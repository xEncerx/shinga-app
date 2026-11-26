import 'dart:collection';

import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

/// Visits the stored references of a recognized immutable native model.
typedef NativeGraphModelVisitor = bool Function(Object value, void Function(Object?) add);

/// Bounds a same-code isolate payload before it is copied by isolate transport.
///
/// Byte charges are a deterministic accounting unit, not a heap measurement:
/// each reference costs eight bytes, each distinct non-scalar object sixteen,
/// and each string occurrence its UTF-8 length. Shared references are charged
/// at each edge; children are revisited only at a greater depth. Cycles
/// therefore reach the depth ceiling and are rejected.
final class BoundedNativeGraph {
  /// Creates an aggregate budget for one request or result payload.
  const BoundedNativeGraph({required this.maxBytes});

  /// Maximum accounting bytes for the complete payload.
  final int maxBytes;

  /// Checks [root] and returns its accounting byte charge.
  ///
  /// [visitModel] must only recognize sendable immutable model declarations.
  /// Unknown objects, functions, ports and interpreter objects are rejected.
  int measure(Object? root, NativeGraphModelVisitor visitModel) =>
      _measure([(root, 0)], visitModel, null);

  /// Measures several argument roots as one budget without wrapping their graph.
  ///
  /// [normalize] may expose a bridge wrapper's underlying value without
  /// charging the wrapper or changing the depth of the represented value.
  int measureRoots(
    Iterable<Object?> roots,
    NativeGraphModelVisitor visitModel, {
    Object? Function(Object?)? normalize,
  }) {
    final pending = <(Object?, int)>[];
    for (final root in roots) {
      if (pending.length >= PluginProtocolLimits.maxJsonNodes) {
        throw const PluginProtocolException('native_graph.too_many_nodes');
      }
      pending.add((root, 0));
    }
    return _measure(pending, visitModel, normalize);
  }

  int _measure(
    List<(Object?, int)> pending,
    NativeGraphModelVisitor visitModel,
    Object? Function(Object?)? normalize,
  ) {
    final seenDepth = HashMap<Object, int>.identity();
    var nodes = 0;
    var bytes = 0;

    void charge(int amount) {
      bytes += amount;
      if (bytes > maxBytes) throw const PluginProtocolException('native_graph.too_large');
    }

    while (pending.isNotEmpty) {
      final (rawValue, depth) = pending.removeLast();
      final value = normalize == null ? rawValue : normalize(rawValue);
      if (++nodes > PluginProtocolLimits.maxJsonNodes) {
        throw const PluginProtocolException('native_graph.too_many_nodes');
      }
      charge(8);
      if (depth > PluginProtocolLimits.maxInvocationPayloadDepth) {
        throw const PluginProtocolException('native_graph.too_deep');
      }
      if (value == null || value is bool || value is num) continue;
      if (value is String) {
        final length = _utf8Length(value);
        if (length > PluginProtocolLimits.maxStringBytes) {
          throw const PluginProtocolException('native_graph.string_too_large');
        }
        charge(length);
        continue;
      }
      final previousDepth = seenDepth[value];
      if (previousDepth != null && previousDepth >= depth) continue;
      seenDepth[value] = depth;
      if (previousDepth == null) charge(16);

      void add(Object? child) {
        if (nodes + pending.length >= PluginProtocolLimits.maxJsonNodes) {
          throw const PluginProtocolException('native_graph.too_many_nodes');
        }
        pending.add((child, depth + 1));
      }

      if (value is Uri) {
        add(value.toString());
      } else if (value is DateTime) {
        add(value.microsecondsSinceEpoch);
        add(value.isUtc);
      } else if (value is List) {
        _checkCollection(value.length);
        final iterator = value.iterator;
        while (iterator.moveNext()) {
          add(iterator.current);
        }
      } else if (value is Set) {
        _checkCollection(value.length);
        final iterator = value.iterator;
        while (iterator.moveNext()) {
          add(iterator.current);
        }
      } else if (value is Map) {
        _checkCollection(value.length);
        for (final entry in value.entries) {
          add(entry.key);
          add(entry.value);
        }
      } else if (!visitModel(value, add)) {
        throw const PluginProtocolException('native_graph.unsupported_value');
      }
    }
    return bytes;
  }
}

void _checkCollection(int length) {
  if (length > PluginProtocolLimits.maxCollectionLength) {
    throw const PluginProtocolException('native_graph.collection_too_large');
  }
}

int _utf8Length(String value) {
  var length = 0;
  for (var index = 0; index < value.length; index++) {
    final unit = value.codeUnitAt(index);
    if (unit < 0x80) {
      length++;
    } else if (unit < 0x800) {
      length += 2;
    } else if (unit >= 0xd800 &&
        unit <= 0xdbff &&
        index + 1 < value.length &&
        value.codeUnitAt(index + 1) >= 0xdc00 &&
        value.codeUnitAt(index + 1) <= 0xdfff) {
      length += 4;
      index++;
    } else {
      length += 3;
    }
    if (length > PluginProtocolLimits.maxStringBytes) return length;
  }
  return length;
}
