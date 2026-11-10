import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_protocol/plugin_protocol.dart';
import 'package:shinga/features/plugins/plugins.dart';
import 'package:shinga/features/search/presentation/widgets/search_filters.dart';
import 'package:shinga/i18n/translations.g.dart';
import 'package:ui_kit/ui_kit.dart';

void main() {
  testWidgets(
    'defaults initialize a draft, reset clears it, dismissal leaves applied input alone',
    (tester) async {
      final label = LocalizedText({LocaleTag.tryParse('en')!: 'Available'});
      final schema = CatalogSearchSchema(
        sections: [
          CatalogSearchSection(
            id: 'main',
            label: label,
            advanced: false,
            fields: [
              CatalogSearchField(
                id: 'available',
                label: label,
                kind: CatalogSearchFieldKind.boolean,
                defaultValue: const CatalogBooleanValue(true),
              ),
            ],
          ),
        ],
        sorts: [],
      );
      final applied = CatalogSearchInput();
      Object? result = 'not closed';
      await tester.pumpWidget(
        TranslationProvider(
          child: MaterialApp(
            theme: AppTheme.lightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await showSaAdaptiveSurface<CatalogSearchInput>(
                      context: context,
                      barrierLabel: 'Close',
                      builder: (_) =>
                          SearchFilters(schema: schema, applied: applied, initialDefaults: true),
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SaOptionalBooleanSelector>(find.byType(SaOptionalBooleanSelector)).value,
        isTrue,
      );
      await tester.tap(find.text(LocaleSettings.currentLocale.translations.common.reset));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SaOptionalBooleanSelector>(find.byType(SaOptionalBooleanSelector)).value,
        isNull,
      );
      await tester.tap(find.byTooltip(LocaleSettings.currentLocale.translations.common.close));
      await tester.pumpAndSettle();
      expect(result, isNull);
      expect(applied.values, isEmpty);
    },
  );
}
