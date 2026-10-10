import 'dart:collection';

import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// Validates and defensively copies JSON-compatible values under hard limits.
final class BoundedJsonCodec {
  /// Creates a codec with bounded bytes and an optionally stricter container depth.
  const BoundedJsonCodec({
    required this.maxBytes,
    required this.hardMaxBytes,
    this.maxContainerDepth = PluginProtocolLimits.maxJsonDepth,
  });

  /// The serialized UTF-8 byte ceiling used for this boundary.
  final int maxBytes;

  /// The release ceiling that [maxBytes] must not exceed.
  final int hardMaxBytes;

  /// The inclusive container depth ceiling, counting the root as depth zero.
  ///
  /// Scalars inside the deepest permitted container remain admissible.
  final int maxContainerDepth;

  /// Creates an output owner that seals its storage without copying the graph.
  BoundedJsonObjectBuilder objectBuilder() {
    _validateLimits();
    final budget = _JsonOutputBudget(this)..reserve(2, 1, 0);
    return BoundedJsonObjectBuilder._(budget, null, 0);
  }

  /// Validates [value] and returns a deeply immutable JSON-compatible copy.
  Object? validateAndCopy(Object? value) {
    if (value is _CapturedJson) {
      _validateCaptured(value);
      return value;
    }
    _validateLimits();
    final bytes = _scalarBytes(value);
    if (bytes != null) {
      _checkScalarBytes(bytes);
      return value;
    }
    final state = _createState(value);
    return _visitAndCopy(value, state, 0);
  }

  /// Captures an immutable graph and its exact resource metrics in one traversal.
  ({Object? value, int serializedBytes, int nodes, int maxContainerDepth}) capture(Object? value) {
    if (value is _CapturedJson) {
      _validateCaptured(value);
      return (
        value: value,
        serializedBytes: value.serializedBytes,
        nodes: value.nodes,
        maxContainerDepth: value.maxContainerDepth,
      );
    }
    _validateLimits();
    final bytes = _scalarBytes(value);
    if (bytes != null) {
      _checkScalarBytes(bytes);
      return (value: value, serializedBytes: bytes, nodes: 1, maxContainerDepth: -1);
    }
    final state = _createState(value);
    final captured = _visitAndCopy(value, state, 0);
    return (
      value: captured,
      serializedBytes: state.bytes,
      nodes: state.nodes,
      maxContainerDepth: state.maxContainerDepth,
    );
  }

  /// Returns exact serialized bytes after validating without copying [value].
  ///
  /// This lets an owner reuse an already-immutable graph while enforcing a
  /// stricter aggregate boundary before creating its enclosing representation.
  int serializedBytes(Object? value) {
    _validateLimits();
    final bytes = _scalarBytes(value);
    if (bytes == null) return measure(value).serializedBytes;
    if (bytes > maxBytes) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
    return bytes;
  }

  /// Measures a validated JSON graph without materializing another representation.
  ///
  /// This does not establish ownership of a mutable input. Capture once before
  /// retaining it; completed owned values reuse their cached subtree metrics.
  ({int serializedBytes, int nodes, int maxContainerDepth}) measure(Object? value) {
    if (value is _CapturedJson) {
      _validateCaptured(value);
      return (
        serializedBytes: value.serializedBytes,
        nodes: value.nodes,
        maxContainerDepth: value.maxContainerDepth,
      );
    }
    _validateLimits();
    final bytes = _scalarBytes(value);
    if (bytes != null) {
      _checkScalarBytes(bytes);
      return (serializedBytes: bytes, nodes: 1, maxContainerDepth: -1);
    }
    final state = _createState(value);
    _visit(value, state, 0);
    return (
      serializedBytes: state.bytes,
      nodes: state.nodes,
      maxContainerDepth: state.maxContainerDepth,
    );
  }

  _JsonValidationState _createState(Object? value) {
    if (value is! List<Object?> && value is! Map<Object?, Object?>) {
      throw const PluginProtocolException('json.type_unsupported');
    }
    return _JsonValidationState(maxBytes);
  }

  void _checkScalarBytes(int bytes) {
    if (bytes > maxBytes) throw const PluginProtocolException('json.serialized_too_large');
  }

  void _validateLimits() {
    if (maxBytes <= 0 || maxBytes > hardMaxBytes) {
      throw const PluginProtocolException('json.byte_limit.invalid');
    }
    if (maxContainerDepth < 0 || maxContainerDepth > PluginProtocolLimits.maxJsonDepth) {
      throw const PluginProtocolException('json.depth_limit.invalid');
    }
  }

  void _validateCaptured(_CapturedJson value) {
    _validateLimits();
    if (value.serializedBytes > maxBytes) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
    if (value.maxContainerDepth > maxContainerDepth) {
      throw const PluginProtocolException('json.too_deep');
    }
  }

  int? _scalarBytes(Object? value) {
    if (value == null) return 4;
    if (value is bool) return value ? 4 : 5;
    if (value is String) return _encodedStringBytes(value);
    if (value is int) {
      if (value < -PluginProtocolLimits.maxJsSafeInteger ||
          value > PluginProtocolLimits.maxJsSafeInteger) {
        throw const PluginProtocolException('json.integer_not_js_safe');
      }
      return value.toString().length;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw const PluginProtocolException('json.number_not_finite');
      }
      return value.toString().length;
    }
    if (value is num) {
      throw const PluginProtocolException('json.number_unsupported');
    }
    return null;
  }

  void _visit(Object? value, _JsonValidationState state, int depth) {
    state.nodes += 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    final bytes = _scalarBytes(value);
    if (bytes != null) {
      state.addBytes(bytes);
      return;
    }
    if (value is _CapturedJson) {
      _includeCaptured(value, state, depth);
      return;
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

  Object? _visitAndCopy(Object? value, _JsonValidationState state, int depth) {
    state.nodes += 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    final bytes = _scalarBytes(value);
    if (bytes != null) {
      state.addBytes(bytes);
      return value;
    }
    if (value is _CapturedJson) {
      _includeCaptured(value, state, depth);
      return value;
    }
    if (value is List<Object?>) {
      return _copyList(value, state, depth);
    }
    if (value is Map<Object?, Object?>) {
      return _copyMap(value, state, depth);
    }
    throw const PluginProtocolException('json.type_unsupported');
  }

  void _includeCaptured(_CapturedJson value, _JsonValidationState state, int depth) {
    state.nodes += value.nodes - 1;
    if (state.nodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    final containerDepth = depth + value.maxContainerDepth;
    if (containerDepth > maxContainerDepth) {
      throw const PluginProtocolException('json.too_deep');
    }
    state.addBytes(value.serializedBytes);
    if (containerDepth > state.maxContainerDepth) state.maxContainerDepth = containerDepth;
  }

  void _visitList(List<Object?> value, _JsonValidationState state, int depth) {
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      for (var index = 0; index < length; index += 1) {
        _checkUnchangedLength(value.length, length);
        if (index != 0) state.addBytes(1);
        _visit(value[index], state, depth + 1);
      }
      _checkUnchangedLength(value.length, length);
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
      final keys = <String>{};
      for (final entry in value.entries) {
        _checkUnchangedLength(value.length, length);
        if (index >= length) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        if (index != 0) state.addBytes(1);
        final key = entry.key;
        if (key is! String) {
          throw const PluginProtocolException('json.object_key_not_string');
        }
        if (!keys.add(key)) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        state.addBytes(_encodedStringBytes(key) + 1);
        _visit(entry.value, state, depth + 1);
        index += 1;
      }
      if (index != length) {
        throw const PluginProtocolException('json.collection_mutated');
      }
      _checkUnchangedLength(value.length, length);
      state.addBytes(1);
    } finally {
      state.active.remove(value);
    }
  }

  Object _copyList(List<Object?> value, _JsonValidationState state, int depth) {
    final startBytes = state.bytes;
    final startNodes = state.nodes - 1;
    final previousDepth = state.maxContainerDepth;
    state.maxContainerDepth = depth;
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      final copy = <Object?>[];
      for (var index = 0; index < length; index += 1) {
        _checkUnchangedLength(value.length, length);
        if (index != 0) state.addBytes(1);
        copy.add(_visitAndCopy(value[index], state, depth + 1));
      }
      _checkUnchangedLength(value.length, length);
      state.addBytes(1);
      return _CapturedJsonList(
        copy,
        state.bytes - startBytes,
        state.nodes - startNodes,
        state.maxContainerDepth - depth,
      );
    } finally {
      state.active.remove(value);
      if (previousDepth > state.maxContainerDepth) state.maxContainerDepth = previousDepth;
    }
  }

  Object _copyMap(Map<Object?, Object?> value, _JsonValidationState state, int depth) {
    final startBytes = state.bytes;
    final startNodes = state.nodes - 1;
    final previousDepth = state.maxContainerDepth;
    state.maxContainerDepth = depth;
    final length = value.length;
    _checkContainer(value, length, state, depth);
    try {
      state.addBytes(1);
      final copy = <String, Object?>{};
      var index = 0;
      for (final entry in value.entries) {
        _checkUnchangedLength(value.length, length);
        if (index >= length) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        if (index != 0) state.addBytes(1);
        final key = entry.key;
        if (key is! String) {
          throw const PluginProtocolException('json.object_key_not_string');
        }
        if (copy.containsKey(key)) {
          throw const PluginProtocolException('json.collection_mutated');
        }
        state.addBytes(_encodedStringBytes(key) + 1);
        copy[key] = _visitAndCopy(entry.value, state, depth + 1);
        index += 1;
      }
      if (index != length) {
        throw const PluginProtocolException('json.collection_mutated');
      }
      _checkUnchangedLength(value.length, length);
      state.addBytes(1);
      return _CapturedJsonMap(
        copy,
        state.bytes - startBytes,
        state.nodes - startNodes,
        state.maxContainerDepth - depth,
      );
    } finally {
      state.active.remove(value);
      if (previousDepth > state.maxContainerDepth) state.maxContainerDepth = previousDepth;
    }
  }

  void _checkContainer(Object value, int length, _JsonValidationState state, int depth) {
    if (depth > maxContainerDepth) {
      throw const PluginProtocolException('json.too_deep');
    }
    if (length < 0) {
      throw const PluginProtocolException('json.collection_mutated');
    }
    if (length > PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    if (!state.active.add(value)) {
      throw const PluginProtocolException('json.cycle');
    }
    if (depth > state.maxContainerDepth) state.maxContainerDepth = depth;
  }

  void _checkUnchangedLength(int currentLength, int expectedLength) {
    if (currentLength > PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    if (currentLength != expectedLength) {
      throw const PluginProtocolException('json.collection_mutated');
    }
  }

  // Most protocol strings need neither escaping nor multibyte accounting.
  // Native matching skips the per-code-unit interpreted loop without allocating
  // a JSON/UTF-8 representation or changing the slow-path surrogate semantics.
  static final _requiresStringAccounting = RegExp(r'[\x00-\x1f"\\\x80-\uffff]');

  int _encodedStringBytes(String value) {
    if (!_requiresStringAccounting.hasMatch(value)) {
      if (value.length > PluginProtocolLimits.maxStringBytes) {
        throw const PluginProtocolException('json.string_too_large');
      }
      return value.length + 2;
    }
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

abstract interface class _CapturedJson {
  int get serializedBytes;
  int get nodes;
  int get maxContainerDepth;
}

final class _CapturedJsonList extends UnmodifiableListView<Object?> implements _CapturedJson {
  _CapturedJsonList(
    List<Object?> super.source,
    this.serializedBytes,
    this.nodes,
    this.maxContainerDepth,
  );

  @override
  final int serializedBytes;
  @override
  final int nodes;
  @override
  final int maxContainerDepth;
}

final class _CapturedJsonMap extends UnmodifiableMapView<String, Object?> implements _CapturedJson {
  _CapturedJsonMap(
    super.map,
    this.serializedBytes,
    this.nodes,
    this.maxContainerDepth,
  );

  @override
  final int serializedBytes;
  @override
  final int nodes;
  @override
  final int maxContainerDepth;
}

final class _JsonValidationState {
  _JsonValidationState(this.maxBytes);

  final int maxBytes;
  final Set<Object> active = HashSet<Object>.identity();
  int bytes = 0;
  int nodes = 0;
  int maxContainerDepth = -1;

  void addBytes(int count) {
    bytes += count;
    if (bytes > maxBytes) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
  }
}

// The builder retains the eventual JSON storage. Finishing seals descendants
// in place and attaches locally computed metrics, without a second scalar walk.
abstract class _JsonOutputNode {
  _JsonOutputNode(this._budget, this._parent, this._depth);

  final _JsonOutputBudget _budget;
  final _JsonOutputNode? _parent;
  final int _depth;
  var _bytes = 2;
  var _nodes = 1;
  var _containerDepth = 0;
  var _sealed = false;

  void _requireOpen() {
    if (_sealed) throw StateError('JSON output is already complete.');
  }

  void _grow(int bytes, int nodes, int absoluteContainerDepth) {
    _requireOpen();
    _budget.reserve(bytes, nodes, absoluteContainerDepth);
    for (_JsonOutputNode? owner = this; owner != null; owner = owner._parent) {
      owner
        .._bytes += bytes
        .._nodes += nodes;
      final relativeDepth = absoluteContainerDepth - owner._depth;
      if (relativeDepth > owner._containerDepth) owner._containerDepth = relativeDepth;
    }
  }

  int _scalarBytes(Object? value) {
    _requireOpen();
    final bytes = _budget.codec._scalarBytes(value);
    if (bytes == null) throw const PluginProtocolException('json.type_unsupported');
    return bytes;
  }

  ({Object? value, int serializedBytes, int nodes, int maxContainerDepth}) _capture(
    Object? value,
    int prefixBytes,
    int? maxChildBytes,
  ) {
    _requireOpen();
    final remaining = _budget.codec.maxBytes - _budget.bytes - prefixBytes;
    if (remaining <= 0) throw const PluginProtocolException('json.serialized_too_large');
    // Capture applies the opaque value's own ceiling first. The enclosing output
    // checks relative depth in _grow, preserving invalid-child error precedence.
    return BoundedJsonCodec(
      maxBytes: maxChildBytes == null || remaining < maxChildBytes ? remaining : maxChildBytes,
      hardMaxBytes: _budget.codec.hardMaxBytes,
    ).capture(value);
  }

  Object _finish();
}

final class _JsonOutputBudget {
  _JsonOutputBudget(this.codec);

  final BoundedJsonCodec codec;
  int bytes = 0;
  int nodes = 0;

  void reserve(int addedBytes, int addedNodes, int containerDepth) {
    if (containerDepth > codec.maxContainerDepth) {
      throw const PluginProtocolException('json.too_deep');
    }
    if (bytes + addedBytes > codec.maxBytes) {
      throw const PluginProtocolException('json.serialized_too_large');
    }
    if (nodes + addedNodes > PluginProtocolLimits.maxJsonNodes) {
      throw const PluginProtocolException('json.too_many_nodes');
    }
    bytes += addedBytes;
    nodes += addedNodes;
  }
}

/// Builds a bounded object and seals its owned storage with exact subtree metrics.
///
/// Values enter through checked scalar, captured JSON or child-builder methods;
/// callers cannot mint cached metrics or mutate finished storage.
final class BoundedJsonObjectBuilder extends _JsonOutputNode {
  BoundedJsonObjectBuilder._(super._budget, super._parent, super._depth);

  final _fields = <String, Object?>{};
  Map<String, Object?>? _completed;

  int _prefix(String key) {
    _requireOpen();
    if (_fields.length >= PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    if (_fields.containsKey(key)) throw StateError('JSON field is already present.');
    return (_fields.isEmpty ? 0 : 1) + _budget.codec._encodedStringBytes(key) + 1;
  }

  /// Adds one checked primitive and returns its exact serialized byte count.
  int addScalar(String key, Object? value) {
    final bytes = _scalarBytes(value);
    _grow(_prefix(key) + bytes, 1, _depth);
    _fields[key] = value;
    return bytes;
  }

  /// Captures arbitrary JSON once, reusing already completed owned subtrees.
  void addJson(String key, Object? value, {int? maxChildBytes}) {
    final prefix = _prefix(key);
    final capture = _capture(value, prefix, maxChildBytes);
    final depth = capture.value is Map || capture.value is List
        ? _depth + 1 + capture.maxContainerDepth
        : _depth;
    _grow(prefix + capture.serializedBytes, capture.nodes, depth);
    _fields[key] = capture.value;
  }

  /// Adds a child object sharing this output's aggregate resource ceiling.
  BoundedJsonObjectBuilder addObject(String key) {
    _grow(_prefix(key) + 2, 1, _depth + 1);
    final child = BoundedJsonObjectBuilder._(_budget, this, _depth + 1);
    _fields[key] = child;
    return child;
  }

  /// Adds a child array sharing this output's aggregate resource ceiling.
  BoundedJsonListBuilder addList(String key) {
    _grow(_prefix(key) + 2, 1, _depth + 1);
    final child = BoundedJsonListBuilder._(_budget, this, _depth + 1);
    _fields[key] = child;
    return child;
  }

  /// Seals all descendants; repeated completion returns the same owned value.
  Map<String, Object?> finish() {
    final completed = _completed;
    if (completed != null) return completed;
    _sealed = true;
    for (final entry in _fields.entries) {
      final value = entry.value;
      if (value is _JsonOutputNode) _fields[entry.key] = value._finish();
    }
    return _completed = _CapturedJsonMap(_fields, _bytes, _nodes, _containerDepth);
  }

  @override
  Object _finish() => finish();
}

/// Builds a bounded array with the same ownership and metric rules as objects.
final class BoundedJsonListBuilder extends _JsonOutputNode {
  BoundedJsonListBuilder._(super._budget, super._parent, super._depth);

  final _items = <Object?>[];
  List<Object?>? _completed;

  int _prefix() {
    _requireOpen();
    if (_items.length >= PluginProtocolLimits.maxCollectionLength) {
      throw const PluginProtocolException('json.collection_too_large');
    }
    return _items.isEmpty ? 0 : 1;
  }

  /// Adds one checked primitive and returns its exact serialized byte count.
  int addScalar(Object? value) {
    final bytes = _scalarBytes(value);
    _grow(_prefix() + bytes, 1, _depth);
    _items.add(value);
    return bytes;
  }

  /// Adds a child object sharing this output's aggregate resource ceiling.
  BoundedJsonObjectBuilder addObject() {
    _grow(_prefix() + 2, 1, _depth + 1);
    final child = BoundedJsonObjectBuilder._(_budget, this, _depth + 1);
    _items.add(child);
    return child;
  }

  /// Seals all descendants; no later builder mutation can change the result.
  List<Object?> finish() {
    final completed = _completed;
    if (completed != null) return completed;
    _sealed = true;
    for (var index = 0; index < _items.length; index++) {
      final value = _items[index];
      if (value is _JsonOutputNode) _items[index] = value._finish();
    }
    return _completed = _CapturedJsonList(_items, _bytes, _nodes, _containerDepth);
  }

  @override
  Object _finish() => finish();
}
