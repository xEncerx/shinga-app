import 'package:d4rt/d4rt.dart';
import 'package:plugin_protocol/plugin_limits.dart';
// The trusted embedding reuses the SDK's exact byte counter, not a copied rule.
// ignore: implementation_imports
import 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';

/// Delegates trusted embedded JSON work to its existing authoritative native owner.
///
/// No host capability, extra budget, serialized bypass or retained handle table is
/// created. Opaque builders remain worker-local and enforce their original limits.
final class D4rtBoundedJsonBridge {
  D4rtBoundedJsonBridge._();

  /// Registers a library-restricted hook; rejected direct author calls are terminal.
  static void register(D4rt interpreter, void Function() reject) {
    final trustedUri = Uri.parse(libraryUri);
    Object? trusted;
    final textUri = Uri.parse(textLibraryUri);
    Object? trustedText;
    interpreter.registertopLevelFunction('__shingaBoundedJson', (visitor, args, named, types) {
      // D4rt's visitor URI remains the entry library across synchronous imports.
      // Compare the actual executing function to the baked trusted module binding,
      // rather than accepting a spoofable name or the caller's entry URI.
      trusted ??= visitor.moduleLoader.loadModule(trustedUri).environment.get('_bounded');
      trustedText ??= visitor.moduleLoader.loadModule(textUri).environment.get('_nativeUtf8Bytes');
      if (visitor.currentFunction == null ||
          (!identical(visitor.currentFunction, trusted) &&
              !identical(visitor.currentFunction, trustedText)) ||
          named.isNotEmpty ||
          (types?.isNotEmpty ?? false) ||
          args.length != 2 ||
          args[0] is! String ||
          args[1] is! List<Object?>) {
        reject();
        throw StateError('Invalid trusted codec call');
      }
      final operation = args[0]! as String;
      final values = args[1]! as List<Object?>;
      final textCall = identical(visitor.currentFunction, trustedText);
      if (textCall) {
        if (operation != 'utf8' || values.length != 1 || values.single is! String) {
          reject();
          throw StateError('Invalid trusted byte-count call');
        }
        return {'value': SourceApiV1Validation.utf8Bytes(values.single! as String)};
      }
      if (operation == 'utf8') {
        reject();
        throw StateError('Invalid trusted byte-count call');
      }
      try {
        return {'value': _call(operation, values)};
      } on PluginProtocolException catch (error) {
        return {'error': error.code};
      } on _InvalidTrustedCodecCall {
        reject();
        throw StateError('Invalid trusted codec call');
        // Preserve builder misuse errors across the interpreted/native boundary.
        // ignore: avoid_catching_errors
      } on StateError catch (error) {
        return {'stateError': error.message};
      }
    });
  }

  /// Exact embedded library authority, independent of caller-selected budgets.
  static const libraryUri = 'package:plugin_protocol/src/runtime/bounded_json_codec.dart';

  /// Exact SDK byte-counter authority; this path cannot acquire JSON builders.
  static const textLibraryUri = 'package:shinga_plugin_sdk/src/source_api_v1_limits.dart';

  static Object? _call(String operation, List<Object?> args) {
    Never invalid() => throw const _InvalidTrustedCodecCall();
    if (const {'builder', 'capture', 'measure', 'copy', 'bytes'}.contains(operation)) {
      final expected = operation == 'builder' ? 3 : 4;
      if (args.length != expected ||
          args[0] is! int ||
          args[1] is! int ||
          args[2] is! int ||
          (args[1]! as int) > PluginProtocolLimits.maxOutputBytes) {
        invalid();
      }
      final codec = BoundedJsonCodec(
        maxBytes: args[0]! as int,
        hardMaxBytes: args[1]! as int,
        maxContainerDepth: args[2]! as int,
      );
      if (operation == 'builder') return codec.objectBuilder();
      final value = args[3];
      if (operation == 'copy') return codec.validateAndCopy(value);
      if (operation == 'bytes') return codec.serializedBytes(value);
      if (operation == 'measure') {
        final measured = codec.measure(value);
        return {
          'serializedBytes': measured.serializedBytes,
          'nodes': measured.nodes,
          'maxContainerDepth': measured.maxContainerDepth,
        };
      }
      final captured = codec.capture(value);
      return {
        'value': captured.value,
        'serializedBytes': captured.serializedBytes,
        'nodes': captured.nodes,
        'maxContainerDepth': captured.maxContainerDepth,
      };
    }
    if (args.isEmpty) invalid();
    final owner = args[0];
    if (owner is BoundedJsonObjectBuilder) {
      if (operation == 'object.finish' && args.length == 1) return owner.finish();
      if (args.length >= 2 && args[1] is String) {
        final key = args[1]! as String;
        if (operation == 'object.scalar' && args.length == 3) return owner.addScalar(key, args[2]);
        if (operation == 'object.object' && args.length == 2) return owner.addObject(key);
        if (operation == 'object.list' && args.length == 2) return owner.addList(key);
        if (operation == 'object.json' && args.length == 4 && (args[3] == null || args[3] is int)) {
          owner.addJson(key, args[2], maxChildBytes: args[3] as int?);
          return null;
        }
      }
    }
    if (owner is BoundedJsonListBuilder) {
      if (operation == 'list.finish' && args.length == 1) return owner.finish();
      if (operation == 'list.object' && args.length == 1) return owner.addObject();
      if (operation == 'list.scalar' && args.length == 2) return owner.addScalar(args[1]);
    }
    return invalid();
  }
}

final class _InvalidTrustedCodecCall implements Exception {
  const _InvalidTrustedCodecCall();
}
