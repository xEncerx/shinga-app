import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shinga/app/app.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/i18n/translations.g.dart';

void main() => runZonedGuarded<void>(
  () async {
    String? initializationStep;

    $initializeApp(
      onProgress: (_, message) => initializationStep = message,
      onSuccess: (deps) => runApp(
        DependenciesLifecycle(
          dependencies: deps,
          child: InheritedDependencies(
            dependencies: deps,
            child: TranslationProvider(child: const MainApp()),
          ),
        ),
      ),
      onError: (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            context: ErrorDescription('while initializing the application'),
          ),
        );
        runApp(
          InitializationErrorApp(
            error: error,
            stackTrace: stackTrace,
            step: initializationStep,
          ),
        );
      },
    ).ignore();
  },
  (error, stack) => debugPrint('Zone error: $error\n$stack'),
);
