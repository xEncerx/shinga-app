import 'dart:collection';

import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// Validates and defensively copies JSON-compatible values under hard limits.
final class BoundedJsonCodec {
  /// Creates a codec whose configurable byte ceiling cannot exceed [hardMaxBytes].
  const BoundedJsonCodec({required this.maxBytes, required this.hardMaxBytes});

  /// The serialized UTF-8 byte ceiling used for this boundary.
  final int maxBytes;

  /// The release ceiling that [maxBytes] must not exceed.
  final int hardMaxBytes;

  /// Validates [value] and returns a deeply immutable JSON-compatible copy.
  Object? validateAndCopy(Object? value) {
    final state = _createState();
    return _visit(value, state, 0, copyContainers: true);
  }

  /// Returns exact serialized bytes after validating without copying [value].
  ///
  /// This lets an owner reuse an already-immutable graph while enforcing a
  /// stricter aggregate boundary before creating its enclosing representation.
  int serializedBytes(Object? value) {
    final state = _createState();
    _visit(value, state, 0, copyContainers: false);
    return state.bytes;
  }

  _JsonValidationState _createState() {
    if (maxBytes <= 0 || maxBytes > hardMaxBytes) {
      throw const PluginProtocolException('json.byte_limit.invalid');
    }
    return _JsonValidationState(maxBytes);
  }

  Object? _visit(
    Object? value,
    _JsonValidationState state,
    int depth, {
    required bool copyContainers,
  }) {
    state.nodes += 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    if (value == null) {
      state.addBytes(4);
      return value;
    }
    if (value is bool) {
      state.addBytes(value ? 4 : 5);
      return value;
    }
    if (value is String) {
      state.addBytes(_encodedStringBytes(value));
      return value;
    }
    if (value is int) {
      if (value < -PluginProtocolLimits.maxJsSafeInteger ||
          value > PluginProtocolLimits.maxJsSafeInteger) {
        throw const PluginProtocolException('json.integer_not_js_safe');
      }
      state.addBytes(value.toString().length);
      return value;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw const PluginProtocolException('json.number_not_finite');
      }
      state.addBytes(value.toString().length);
      return value;
    }
    if (value is num) {
      throw const PluginProtocolException('json.number_unsupported');
    }
    if (value is List<Object?>) {
      return _visitList(value, state, depth, copyContainers: copyContainers);
    }
    if (value is Map<Object?, Object?>) {
      return _visitMap(value, state, depth, copyContainers: copyContainers);
    }
    throw const PluginProtocolException('json.type_unsupported');
  }

  List<Object?> _visitList(
    List<Object?> value,
    _JsonValidationState state,
    int depth, {
    required bool copyContainers,
  }) {
    _checkContainer(value, value.length, state, depth);
    try {
      state.addBytes(1);
      final copy = copyContainers ? <Object?>[] : null;
      for (var index = 0; index < value.length; index += 1) {
        if (index != 0) state.addBytes(1);
        final item = _visit(
          value[index],
          state,
          depth + 1,
          copyContainers: copyContainers,
        );
        copy?.add(item);
      }
      state.addBytes(1);
      return copy == null ? value : List<Object?>.unmodifiable(copy);
    } finally {
      state.active.remove(value);
    }
  }

  Map<Object?, Object?> _visitMap(
    Map<Object?, Object?> value,
    _JsonValidationState state,
    int depth, {
    required bool copyContainers,
  }) {
    _checkContainer(value, value.length, state, depth);
    try {
      state.addBytes(1);
      final copy = copyContainers ? <String, Object?>{} : null;
      var index = 0;
      for (final entry in value.entries) {
        if (index != 0) state.addBytes(1);
        final key = entry.key;
        if (key is! String) {
          throw const PluginProtocolException('json.object_key_not_string');
        }
        state.addBytes(_encodedStringBytes(key) + 1);
        final item = _visit(
          entry.value,
          state,
          depth + 1,
          copyContainers: copyContainers,
        );
        if (copy != null) copy[key] = item;
        index += 1;
      }
      state.addBytes(1);
      if (copy == null) return value;
      return Map<String, Object?>.unmodifiable(copy);
    } finally {
      state.active.remove(value);
    }
  }

  void _checkContainer(Object value, int length, _JsonValidationState state, int depth) {
    if (depth > PluginProtocolLimits.maxJsonDepth) {
      throw const PluginProtocolException('json.too_deep');
    }
    if (length > PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    if (!state.active.add(value)) {
      throw const PluginProtocolException('json.cycle');
    }
  }

  int _encodedStringBytes(String value) {
    var valueBytes = 0;
    var encodedBytes = 2;
    for (var index = 0; index < value.length; index += 1) {
      final codeUnit = value.codeUnitAt(index);
      if (codeUnit >= 0xd800 && codeUnit <= 0xdbff) {
        final hasTrail =
            index + 1 < value.length &&
            value.codeUnitAt(index + 1) >= 0xdc00 &&
            value.codeUnitAt(index + 1) <= 0xdfff;
        if (hasTrail) {
          valueBytes += 4;
          encodedBytes += 4;
          index += 1;
        } else {
          valueBytes += 3;
          encodedBytes += 6;
        }
      } else if (codeUnit >= 0xdc00 && codeUnit <= 0xdfff) {
        valueBytes += 3;
        encodedBytes += 6;
      } else {
        final codeUnitBytes = switch (codeUnit) {
          <= 0x7f => 1,
          <= 0x7ff => 2,
          _ => 3,
        };
        valueBytes += codeUnitBytes;
        encodedBytes += switch (codeUnit) {
          0x08 || 0x09 || 0x0a || 0x0c || 0x0d || 0x22 || 0x5c => 2,
          < 0x20 => 6,
          _ => codeUnitBytes,
        };
      }
      if (valueBytes > PluginProtocolLimits.maxStringBytes) {
        throw const PluginProtocolException('json.string_too_large');
      }
    }
    if (valueBytes > PluginProtocolLimits.maxStringBytes) {
      throw const PluginProtocolException('json.string_too_large');
    }
    return encodedBytes;
  }
}

final class _JsonValidationState {
  _JsonValidationState(this.maxBytes);

  final int maxBytes;
  final Set<Object> active = HashSet<Object>.identity();
  int bytes = 0;
  int nodes = 0;

  void addBytes(int count) {
    bytes += count;
    if (bytes > maxBytes) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
  }
}
