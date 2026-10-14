// Embedded under the original protocol URI, never imported by native runtime.
// This template has the protocol package identity when embedded.
// ignore_for_file: implementation_imports
import 'package:plugin_protocol/src/runtime/plugin_protocol_exception.dart';
import 'package:plugin_protocol/src/runtime/plugin_protocol_limits.dart';

// Removed from embedded source by the generator, as for __shingaHost.
external Object? __shingaBoundedJson(String operation, List<Object?> arguments);

Object? _bounded(String operation, List<Object?> arguments) {
  final result = __shingaBoundedJson(operation, arguments)! as Map<Object?, Object?>;
  final error = result['error'];
  if (error is String) throw PluginProtocolException(error);
  final state = result['stateError'];
  if (state is String) throw StateError(state);
  return result['value'];
}

/// Exact protocol codec facade using the authoritative worker-native implementation.
final class BoundedJsonCodec {
  /// Retains the existing constructor and validation-on-use semantics.
  const BoundedJsonCodec({
    required this.maxBytes,
    required this.hardMaxBytes,
    this.maxContainerDepth = PluginProtocolLimits.maxJsonDepth,
  });

  /// Inclusive byte budget.
  final int maxBytes;

  /// Existing hard ceiling, never increased by the worker hook.
  final int hardMaxBytes;

  /// Existing inclusive container-depth budget.
  final int maxContainerDepth;
  List<Object?> _arguments(Object? value) => [maxBytes, hardMaxBytes, maxContainerDepth, value];

  /// Creates a bounded, worker-local output owner.
  BoundedJsonObjectBuilder objectBuilder() =>
      BoundedJsonObjectBuilder._(_bounded('builder', [maxBytes, hardMaxBytes, maxContainerDepth])!);

  /// Captures JSON using the original native ownership and precedence rules.
  Object? validateAndCopy(Object? value) => _bounded('copy', _arguments(value));

  /// Captures JSON and exact cached subtree metrics in one native traversal.
  ({Object? value, int serializedBytes, int nodes, int maxContainerDepth}) capture(Object? value) {
    final result = _bounded('capture', _arguments(value))! as Map<Object?, Object?>;
    return (
      value: result['value'],
      serializedBytes: result['serializedBytes']! as int,
      nodes: result['nodes']! as int,
      maxContainerDepth: result['maxContainerDepth']! as int,
    );
  }

  /// Measures without materializing another JSON representation.
  ({int serializedBytes, int nodes, int maxContainerDepth}) measure(Object? value) {
    final result = _bounded('measure', _arguments(value))! as Map<Object?, Object?>;
    return (
      serializedBytes: result['serializedBytes']! as int,
      nodes: result['nodes']! as int,
      maxContainerDepth: result['maxContainerDepth']! as int,
    );
  }

  /// Applies the original scalar/graph byte validation.
  int serializedBytes(Object? value) => _bounded('bytes', _arguments(value))! as int;
}

/// An opaque original native builder, never a caller-minted metrics claim.
final class BoundedJsonObjectBuilder {
  BoundedJsonObjectBuilder._(this._owner);
  final Object _owner;

  /// Adds one bounded scalar through the original owner.
  int addScalar(String key, Object? value) =>
      _bounded('object.scalar', [_owner, key, value])! as int;

  /// Captures opaque JSON with the original child-first error precedence.
  void addJson(String key, Object? value, {int? maxChildBytes}) {
    _bounded('object.json', [_owner, key, value, maxChildBytes]);
  }

  /// Adds an object sharing the original aggregate budget.
  BoundedJsonObjectBuilder addObject(String key) =>
      BoundedJsonObjectBuilder._(_bounded('object.object', [_owner, key])!);

  /// Adds a list sharing the original aggregate budget.
  BoundedJsonListBuilder addList(String key) =>
      BoundedJsonListBuilder._(_bounded('object.list', [_owner, key])!);

  /// Seals original storage without a redundant traversal or mutable alias.
  Map<String, Object?> finish() => _bounded('object.finish', [_owner])! as Map<String, Object?>;
}

/// An opaque original native array builder sharing its enclosing budget.
final class BoundedJsonListBuilder {
  BoundedJsonListBuilder._(this._owner);
  final Object _owner;

  /// Adds one bounded scalar through the original owner.
  int addScalar(Object? value) => _bounded('list.scalar', [_owner, value])! as int;

  /// Adds an object sharing the original aggregate budget.
  BoundedJsonObjectBuilder addObject() =>
      BoundedJsonObjectBuilder._(_bounded('list.object', [_owner])!);

  /// Seals original storage without copying completed values.
  List<Object?> finish() => _bounded('list.finish', [_owner])! as List<Object?>;
}
