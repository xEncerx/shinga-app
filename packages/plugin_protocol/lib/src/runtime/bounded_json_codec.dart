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
    return _visitAndCopy(value, state, 0, immutable: true);
  }

  /// Captures one mutable canonical graph under the full JSON resource budget.
  ///
  /// This internal protocol primitive lets a higher-level canonicalizer
  /// normalize the captured graph in place before it publishes an immutable
  /// snapshot. It is deliberately not exported by the package API.
  ///
  /// [validateContainer] receives the current JSON path and collection length
  /// before the mutable copy allocates that container. [subtreeByteLimit]
  /// applies a serialized budget during the first traversal of a selected
  /// subtree, including its delimiters and all nested descendants.
  Object? validateAndCopyMutable(
    Object? value, {
    Object? validateContainer,
    int? Function(List<Object?> path)? subtreeByteLimit,
  }) {
    final state = _createState(
      validateContainer: validateContainer,
      subtreeByteLimit: subtreeByteLimit,
    );
    return _visitAndCopy(value, state, 0, immutable: false);
  }

  /// Returns exact serialized bytes after validating without copying [value].
  ///
  /// This lets an owner reuse an already-immutable graph while enforcing a
  /// stricter aggregate boundary before creating its enclosing representation.
  int serializedBytes(Object? value) => measure(value).serializedBytes;

  /// Measures a validated JSON graph without materializing another representation.
  ///
  /// Aggregate encoders use these metrics to apply byte, node, and depth limits
  /// in one bounded traversal before retaining caller-owned data.
  ({int serializedBytes, int nodes, int maxContainerDepth}) measure(Object? value) {
    final state = _createState();
    _visit(value, state, 0);
    return (
      serializedBytes: state.bytes,
      nodes: state.nodes,
      maxContainerDepth: state.maxContainerDepth,
    );
  }

  _JsonValidationState _createState({
    Object? validateContainer,
    int? Function(List<Object?> path)? subtreeByteLimit,
  }) {
    if (maxBytes <= 0 || maxBytes > hardMaxBytes) {
      throw const PluginProtocolException('json.byte_limit.invalid');
    }
    return _JsonValidationState(maxBytes, validateContainer, subtreeByteLimit);
  }

  void _visit(Object? value, _JsonValidationState state, int depth) {
    state.nodes += 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    if (value == null) {
      state.addBytes(4);
      return;
    }
    if (value is bool) {
      state.addBytes(value ? 4 : 5);
      return;
    }
    if (value is String) {
      state.addBytes(_encodedStringBytes(value));
      return;
    }
    if (value is int) {
      if (value < -PluginProtocolLimits.maxJsSafeInteger ||
          value > PluginProtocolLimits.maxJsSafeInteger) {
        throw const PluginProtocolException('json.integer_not_js_safe');
      }
      state.addBytes(value.toString().length);
      return;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw const PluginProtocolException('json.number_not_finite');
      }
      state.addBytes(value.toString().length);
      return;
    }
    if (value is num) {
      throw const PluginProtocolException('json.number_unsupported');
    }
    if (value is List<Object?>) {
      _visitList(value, state, depth);
      return;
    }
    if (value is Map<Object?, Object?>) {
      _visitMap(value, state, depth);
      return;
    }
    throw const PluginProtocolException('json.type_unsupported');
  }

  Object? _visitAndCopy(
    Object? value,
    _JsonValidationState state,
    int depth, {
    required bool immutable,
  }) {
    final limit = state.subtreeByteLimit?.call(state.path);
    if (limit == null) return _visitAndCopyValue(value, state, depth, immutable: immutable);
    final previousStart = state.scopedStart;
    final previousLimit = state.scopedLimit;
    state
      ..scopedStart = state.bytes
      ..scopedLimit = limit;
    try {
      return _visitAndCopyValue(value, state, depth, immutable: immutable);
    } finally {
      state
        ..scopedStart = previousStart
        ..scopedLimit = previousLimit;
    }
  }

  Object? _visitAndCopyValue(
    Object? value,
    _JsonValidationState state,
    int depth, {
    required bool immutable,
  }) {
    state.nodes += 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    if (value == null) {
      state.addBytes(4);
      return null;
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
      return _copyList(value, state, depth, immutable: immutable);
    }
    if (value is Map<Object?, Object?>) {
      return _copyMap(value, state, depth, immutable: immutable);
    }
    throw const PluginProtocolException('json.type_unsupported');
  }

  void _visitList(List<Object?> value, _JsonValidationState state, int depth) {
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      for (var index = 0; index < length; index += 1) {
        _checkUnchangedLength(value, length);
        if (index != 0) state.addBytes(1);
        state.path.add(index);
        try {
          _visit(value[index], state, depth + 1);
        } finally {
          state.path.removeLast();
        }
      }
      _checkUnchangedLength(value, length);
      state.addBytes(1);
    } finally {
      state.active.remove(value);
    }
  }

  void _visitMap(Map<Object?, Object?> value, _JsonValidationState state, int depth) {
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      var index = 0;
      for (final entry in value.entries) {
        _checkUnchangedLength(value, length);
        if (index >= length) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        if (index != 0) state.addBytes(1);
        final key = entry.key;
        if (key is! String) {
          throw const PluginProtocolException('json.object_key_not_string');
        }
        state.addBytes(_encodedStringBytes(key) + 1);
        state.path.add(key);
        try {
          _visit(entry.value, state, depth + 1);
        } finally {
          state.path.removeLast();
        }
        index += 1;
      }
      if (index != length) {
        throw const PluginProtocolException('json.collection_mutated');
      }
      _checkUnchangedLength(value, length);
      state.addBytes(1);
    } finally {
      state.active.remove(value);
    }
  }

  Object _copyList(
    List<Object?> value,
    _JsonValidationState state,
    int depth, {
    required bool immutable,
  }) {
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      final copy = <Object?>[];
      for (var index = 0; index < length; index += 1) {
        _checkUnchangedLength(value, length);
        if (index != 0) state.addBytes(1);
        state.path.add(index);
        try {
          copy.add(_visitAndCopy(value[index], state, depth + 1, immutable: immutable));
        } finally {
          state.path.removeLast();
        }
      }
      _checkUnchangedLength(value, length);
      state.addBytes(1);
      return immutable ? UnmodifiableListView(copy) : copy;
    } finally {
      state.active.remove(value);
    }
  }

  Object _copyMap(
    Map<Object?, Object?> value,
    _JsonValidationState state,
    int depth, {
    required bool immutable,
  }) {
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      final copy = <String, Object?>{};
      var index = 0;
      for (final entry in value.entries) {
        _checkUnchangedLength(value, length);
        if (index >= length) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        if (index != 0) state.addBytes(1);
        final key = entry.key;
        if (key is! String) {
          throw const PluginProtocolException('json.object_key_not_string');
        }
        state.addBytes(_encodedStringBytes(key) + 1);
        state.path.add(key);
        try {
          copy[key] = _visitAndCopy(entry.value, state, depth + 1, immutable: immutable);
        } finally {
          state.path.removeLast();
        }
        index += 1;
      }
      if (index != length) {
        throw const PluginProtocolException('json.collection_mutated');
      }
      _checkUnchangedLength(value, length);
      state.addBytes(1);
      return immutable ? UnmodifiableMapView(copy) : copy;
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
    final validator = state.validateContainer;
    if (validator != null) {
      (validator as dynamic)(state.path, length);
    }
    if (!state.active.add(value)) {
      throw const PluginProtocolException('json.cycle');
    }
    if (depth > state.maxContainerDepth) state.maxContainerDepth = depth;
  }

  void _checkUnchangedLength(Object value, int expectedLength) {
    final currentLength = switch (value) {
      final List<Object?> list => list.length,
      final Map<Object?, Object?> map => map.length,
      _ => throw StateError('JSON container changed type during traversal.'),
    };
    if (currentLength > PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    if (currentLength != expectedLength) {
      throw const PluginProtocolException('json.collection_mutated');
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
  _JsonValidationState(this.maxBytes, this.validateContainer, this.subtreeByteLimit);

  final int maxBytes;
  final Object? validateContainer;
  final int? Function(List<Object?> path)? subtreeByteLimit;
  int? scopedStart;
  int? scopedLimit;
  final List<Object?> path = <Object?>[];
  final Set<Object> active = HashSet<Object>.identity();
  int bytes = 0;
  int nodes = 0;
  int maxContainerDepth = -1;

  void addBytes(int count) {
    bytes += count;
    if (bytes > maxBytes || (scopedStart != null && bytes - scopedStart! > scopedLimit!)) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
  }
}
