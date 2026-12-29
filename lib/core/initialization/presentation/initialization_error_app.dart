import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

/// Presents startup diagnostics without requiring initialized dependencies.
class InitializationErrorApp extends StatelessWidget {
  /// Captures the original failure and the last reported initialization step.
  const InitializationErrorApp({
    required this.error,
    required this.stackTrace,
    this.step,
    super.key,
  });

  /// The failure that prevented application startup.
  final Object error;

  /// The original failure location.
  final StackTrace stackTrace;

  /// The last step reported before failure, if initialization reached a step.
  final String? step;

  @override
  Widget build(BuildContext context) => TranslationProvider(
    child: Builder(
      builder: (context) {
        final messages = Translations.of(context).app.startupError;
        final currentStep = step;

        return MaterialApp(
          theme: AppTheme.lightTheme(),
          locale: TranslationProvider.of(context).flutterLocale,
          supportedLocales: AppLocaleUtils.supportedLocales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Scaffold(
            body: SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 800),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.s16),
                    child: Column(
                      children: [
                        SaStateMessage.error(
                          title: messages.title,
                          description: messages.description,
                        ),
                        if (currentStep != null) ...[
                          const SizedBox(height: AppSpacing.s12),
                          SaText(messages.step(step: currentStep)),
                        ],
                        const SizedBox(height: AppSpacing.s12),
                        ExpansionTile(
                          initiallyExpanded: kDebugMode,
                          title: SaText(messages.details),
                          childrenPadding: const EdgeInsets.all(AppSpacing.s12),
                          children: [
                            SelectionArea(
                              child: Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: SaText('$error\n\n$stackTrace'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
