import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shinga/app/app.dart';
import 'package:shinga/core/core.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

void main() => runZonedGuarded<void>(
  () async {
    // final progress = ValueNotifier<({int progress, String message})>(
    //   (progress: 0, message: ''),
    // );

    $initializeApp(
      // onProgress: (p, msg) => progress.value = (progress: p, message: msg),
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
          TranslationProvider(
            child: Builder(
              builder: (context) {
                final message = Translations.of(context).failures.unknown;
                return MaterialApp(
                  theme: AppTheme.lightTheme(),
                  home: Scaffold(
                    body: Center(
                      child: SaStateMessage.error(
                        title: message.title,
                        description: message.description,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    ).ignore();
  },
  (error, stack) => debugPrint('Zone error: $error\n$stack'),
);
