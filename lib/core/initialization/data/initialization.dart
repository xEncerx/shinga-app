import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shinga/core/initialization/data/initialize_dependencies.dart';
import 'package:shinga/core/initialization/model/dependencies.dart';

Future<Dependencies>? _$initializeApp;

/// Initializes the application and its dependencies.
Future<Dependencies> $initializeApp({
  void Function(int progress, String message)? onProgress,
  FutureOr<void> Function(Dependencies dependencies)? onSuccess,
  void Function(Object error, StackTrace stackTrace)? onError,
}) => _$initializeApp ??= Future<Dependencies>(() async {
  WidgetsBinding? binding;
  Dependencies? acquired;
  var timedOut = false;
  try {
    binding = WidgetsFlutterBinding.ensureInitialized()..deferFirstFrame();

    final pending = $initializeDependencies(onProgress: onProgress);
    final settled = pending.then(
      (value) async {
        if (timedOut) {
          try {
            await value.dispose();
          } on Object catch (error, stackTrace) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                context: ErrorDescription('while disposing late initialization'),
              ),
            );
          }
        }
        return value;
      },
      onError: (Object error, StackTrace stackTrace) {
        if (timedOut) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              context: ErrorDescription('after initialization timed out'),
            ),
          );
        }
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
    final dependencies = await settled.timeout(
      const Duration(minutes: 1),
      onTimeout: () {
        timedOut = true;
        unawaited(
          settled.then<void>(
            (_) {
              _$initializeApp = null;
            },
            onError: (Object _, StackTrace _) {
              _$initializeApp = null;
            },
          ),
        );
        throw TimeoutException('Application initialization timed out');
      },
    );
    acquired = dependencies;

    await onSuccess?.call(dependencies);
    acquired = null;
    return dependencies;
  } on Object catch (error, stackTrace) {
    if (acquired != null) {
      try {
        await acquired.dispose();
      } on Object catch (cleanupError, cleanupStack) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: cleanupError,
            stack: cleanupStack,
            context: ErrorDescription('while cleaning up failed application handoff'),
          ),
        );
      }
    }
    onError?.call(error, stackTrace);
    rethrow;
  } finally {
    binding?.allowFirstFrame();
    if (!timedOut) _$initializeApp = null;
  }
});
